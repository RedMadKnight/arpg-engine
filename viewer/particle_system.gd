extends Node3D
## One of the game's particle systems (a .prt read by D3Game.particle_info, d3sno's render view), run and
## drawn by the native D3Particles as d3sno describes the game doing it (70_particles.md PA7, PA10):
##
## - each curve draws its own r per particle (system curves: once per system), shaped by its distribution;
##   its time is age / its axis's duration, wrapping inside its loop;
## - spawn rate in particles per second, the count kept alive as a minimum; the emitter's shape by its code
##   (sphere, upper half-sphere, ring with a height range, box between two corners, the owner's mesh);
## - motion: world and relative velocity, acceleration, position curves' change, out from the origin
##   (sphere), out from and about the cylinder axis, towards the attractor; roll and roll speed;
## - the flipbook from the texture's animation block: a start frame (with a random extra), a rate, loop or
##   once; UV scroll, clamp and turn from it (mode 2), about the corner or the middle (word 35 bit 3); a
##   card's UV is always one frame's (word 29, scaling to a frame, is for meshes' own UVs);
## - the card faces as ParticleFacing names say (camera, flat, upright), blends as the shader map's name
##   says (additive, alpha, premultiplied, subtractive; distortion is not drawn).
##
## Lengths are the game's units (the system node sits in the game's z-up space).

const FxLayers := preload("res://viewer/fx_layers.gd")
const SHADER := preload("res://viewer/particle.gdshader")
const MAX_PARTICLES := 200
const MAX_FRAMES := 64                    # a flipbook's frames the shader holds (some fires have 36 or 64)
const BLENDS := {"additive": "blend_add", "alpha": "blend_mix", "premultiplied": "blend_premul_alpha",
		"subtractive": "blend_sub", "multiply": "blend_mul", "unknown": "blend_mix"}
const LAYER_WATER := 4              # drawn only into the water's map of rings (ripple_maps.gd)
const LAYER_INTERACTIVE_FOG := 16   # drawn only into the map that parts the mist (the same)
const MAP_SHADER := preload("res://viewer/ripple.gdshader")
const FLAT_FACINGS := [1, 3, 7, 9, 10, 12]  # UP, POSTER_ON_ARROW, STATIC (the system's axes: d3sno PA10.7,
                                            # their order inferred), GROUND, GROUND_PROJECTION, FRISBEE
const UPRIGHT_FACINGS := [2, 6, 11]       # SIDE_OF_ARROW, CYLINDER_BILLBOARD, SPIKY_BALL
const LOCKED_FACING := 13                 # CAMERA_LOCKED_TO_XY: level, turned with the camera's heading (PA10.7)
const ARROW_FACINGS := [2, 3, 11]         # cards along the motion: their z the way the particle moves (a spiky
                                          # ball's spikes: along their way out)
const ORIGIN_FACINGS := {5: 3, 4: 4}      # SPHERE, CYLINDER: the face along (particle - system origin), the
                                          # cylinder's flattened to the ground (PA10.7)
const UP_FACING := 1                      # level in the world, whatever way its system is turned
const SPIKY_FACING := 11                  # its long axis from the system's origin out to it
const FRISBEE_FACING := 12                # flat along its flight, tilted as it climbs or falls (PA10.7)
const FLAG_BOTTOM_ALIGNED := 1 << 7       # d3sno: bit 7 bottom-aligned
const SOFT_RANGE := 2.0                   # how near what is behind a soft card fades it out (the soft programs' fixed 0.5 a unit)
const SLOT_DIFFUSE := 1
const SLOT_ALPHA := 19
const Programs := preload("res://viewer/particle_programs.gd")
const FLAT_LIFT := 2.0                    # a flat card this much nearer the eye than it lies (world units, ours)
const NEAR := 120.0                       # the reach when the viewer sets none

static var shaders := {}                  # blend render mode -> Shader
const TINT_SATURATION := 0.2              # a coloured alpha texture: its pixels' mean saturation over this (ours)
static var live := true                   # set by the viewer: false while the camera is free (all wait)
static var centre := Vector3.ZERO         # and where the world runs: systems farther than reach wait
static var reach := NEAR
static var view: Array = []                # its planes, facing out of it ([]: no camera)
static var seen_from: Viewport = null     # the view whose camera look_from() gave: only its systems are passed by
static var clock := 0.0                   # seconds of play (wake_waiting's)

var info: Dictionary
var sim: Object                           # D3Particles: the simulation, native
var multimesh: MultiMesh
var tall := 1.0                          # how many times taller than wide its cards are (before their stretch)
var boxed := -1.0                         # the half side of the box it is drawn within (_box)
var frame_count := 1


## A shader pass's blend (on, op, source and target factors: 1 zero, 2 one, 3 srccolor, 5 srcalpha, 6 1-srcalpha,
## 7 dstcolor, 11 the constant (1, 1, 1, 0)) as our blends; `fallback` (from the map's name) for the rest.
static func pass_blend(sp: Dictionary, fallback: String) -> String:
	if not sp.has("src"):
		return fallback  # its pass unread: by the map's name
	if not bool(sp.get("blend_on", true)):
		return "alpha"
	var op := int(sp.get("op", 1))
	var src := int(sp.get("src", 5))
	var dst := int(sp.get("dst", 6))
	if op == 3:
		return "subtractive"  # target - source
	if op > 1:
		return fallback
	if dst == 2 and src in [2, 5]:
		return "additive"
	if dst == 6 and src == 5:
		return "alpha"
	if src == 11 and dst == 5 and fallback == "additive":
		return "additive"  # *_additive*_pma: its output alpha is always 1, the behind kept whole
	if (dst == 6 and src == 2) or (src == 11 and dst == 5):
		# the projection pass (*_pma, layer 15) writes the inverse of its coverage into its target: on
		# the screen its colour added over what is behind times one less its coverage (checked: drawn
		# with the alpha as the pass reads it, the behind was wiped where the texture is clear)
		return "premultiplied"
	if src == 7 or (src == 1 and dst == 3):
		return "multiply"
	return fallback


## The shader map's name split into d3sno particle.blend_tokens: blend, alpha and colour multipliers.
static func blend_tokens(name: String) -> Dictionary:
	var out := {"blend": "unknown", "soft": false, "alpha_multiplier": 1, "colour_multiplier": 1}
	if name.is_empty():
		return out
	var tokens: Array = []
	var re := RegEx.create_from_string("[0-9a-z]+")
	for m in re.search_all(name.to_lower()):
		tokens.append(m.get_string())
	var add_n := RegEx.create_from_string("^add(itive)?\\d+x$")
	if tokens.any(func(t: String) -> bool: return t.begins_with("distortion")):
		out["blend"] = "distortion"
	elif "subtractive" in tokens or "subtract" in tokens:
		out["blend"] = "subtractive"
	elif "pma" in tokens and "additive" in tokens:
		out["blend"] = "additive"  # its pass's coverage is 1 (none of what is behind is taken): only added
	elif "pma" in tokens:
		out["blend"] = "premultiplied"
	elif "additive" in tokens or "add" in tokens or "blendadd" in tokens \
			or tokens.any(func(t: String) -> bool: return add_n.search(t) != null):
		out["blend"] = "additive"
	elif "transparent" in tokens or "trans" in tokens:
		out["blend"] = "alpha"
	if "blendadd" in tokens and "pma" in tokens:
		out["layered"] = true
	out["soft"] = "soft" in tokens or "softparticle" in tokens
	var mult := RegEx.create_from_string("^(am|alphamult|cm|colormult|colourmult)(\\d+)x$")
	for t: String in tokens:
		var m := mult.search(t)
		if m:
			out["alpha_multiplier" if m.get_string(1) in ["am", "alphamult"] else "colour_multiplier"] = int(m.get_string(2))
	return out


## Whether an alpha texture is coloured, not grey (the blacksmith's wife's puke: PukeSplatter, yellow, green and red
## under BloodSplatter1's grey spray): then it colours the card as well as shaping it (ours: d3sno names
## the slot alpha only; a grey one would only darken the card, so only a coloured one is used so).
## Whether an alpha texture has an alpha channel of its own (else its red is the alpha), read once per
## texture: reading it back for every system (a bog's 1300 fireflies) cost most of a second.
static func mask_alpha(tex: Texture2D) -> bool:
	if not tex.has_meta("alpha"):  # (kept on the texture itself: a list here would hold it in memory)
		tex.set_meta("alpha", image_alpha(tex.get_image()))
	return bool(tex.get_meta("alpha"))


static func image_alpha(image: Image) -> bool:
	if image.is_compressed():
		image = image.duplicate() as Image
		image.decompress()
	return image.detect_alpha() != Image.ALPHA_NONE


## What mask_alpha and tinted_mask ask, known from the image the texture is made from: reading it back
## from the graphics card stops the frame until the card is done.
static func know_texture(tex: Texture2D, alpha: bool, tinted: bool) -> void:
	tex.set_meta("alpha", alpha)
	tex.set_meta("tinted", tinted)


static func tinted_mask(tex: Texture2D) -> bool:
	if not tex.has_meta("tinted"):
		tex.set_meta("tinted", float(tex.get_meta("coloured")) > TINT_SATURATION if tex.has_meta("coloured") \
				else image_tinted(tex.get_image()))
	return bool(tex.get_meta("tinted"))


static func image_tinted(img: Image) -> bool:
	if img.is_compressed():
		img = img.duplicate() as Image
		img.decompress()
	var sum := 0.0
	var n := 0
	var step := maxi(1, img.get_width() / 32)
	for y in range(0, img.get_height(), step):
		for x in range(0, img.get_width(), step):
			var c := img.get_pixel(x, y)
			sum += c.s
			n += 1
	return n > 0 and sum / n > TINT_SATURATION


## The value of a curve (a D3Game.particle_info curve) at time u (0..1) for the random r: each node's min and
## max are lerped separately between nodes, held past the last node, then lerp(min, max, r).
## The game's axes in the engine's space (core/model_loader.gd up_axis_root): an emitter's shape, a cylinder's
## axis and the world motion curves are along these, whatever way what carries the effect is turned (PA10.5).
const GAME_AXES := Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))


static func sample(curve: Variant, u: float, r: float, default: Variant) -> Variant:
	if curve == null:
		return default
	var nodes: Array = curve["nodes"]
	if nodes.is_empty():
		return default
	var lo: Variant = nodes[0][1]
	var hi: Variant = nodes[0][2]
	if u >= float(nodes[0][0]):  # (of nodes at one time the last counts, as the native ones)
		for i in range(1, nodes.size()):
			var a: Array = nodes[i - 1]
			var b: Array = nodes[i]
			if u < float(b[0]) or i == nodes.size() - 1:
				var span := float(b[0]) - float(a[0])
				var k := clampf((u - float(a[0])) / span, 0.0, 1.0) if span > 0.0 else 1.0
				lo = lerp(a[1], b[1], k)
				hi = lerp(a[2], b[2], k)
				break
	return lerp(lo, hi, r)


## Runs in the native D3Particles; this script sets up its material and hands its buffer to the MultiMesh.
## A system for a .prt, or null when it cannot be drawn (unreadable, mesh particles, distortion, no texture).
## `texture_of` maps a texture name to a Texture2D (or null) and its frames: [Texture2D, Array of Rect2].
static func build(g: Object, name: String, texture_of: Callable, info: Variant = null) -> Node3D:
	var data: Dictionary = info if info is Dictionary else g.call("particle_info", name)
	# every eType but 1 (mesh particles, actor_particles.gd) is cards (d3sno 70_particles.md PA10.6): 2, 3 and 9
	# physics particles (rain, embers, flies), moved by their .phy (the native step_body); 7 and 8 come from another
	# path in the game, here spawned as the rest (ours); 10's fixed world origin is not used (ours)
	if data.is_empty() or int(data["kind"]) == 1:
		return null
	var tokens := blend_tokens(String(data["shader_map"]))
	var drawn: Dictionary = data.get("shader_pass", {})
	# never on the screen: drawn into the water's map (1) or the mist's (2), seen only through what reads them
	var goes_into := 1 if String(data["shader_map"]).to_lower() == "particle_water_sim" or int(drawn.get("layer", 0)) == LAYER_WATER \
			else 2 if int(drawn.get("layer", 0)) == LAYER_INTERACTIVE_FOG else 0
	if goes_into != 0:
		pass
	elif not drawn.is_empty():
		# the shader's pass decides (the clean-room description's point 5): not drawn with other than one
		# pass, as distortion (its medium entry's layer 3) or into the interactive fog; else its blend
		if bool(drawn.get("distortion", false)) or int(drawn.get("passes", 1)) != 1:
			return null
		tokens["blend"] = pass_blend(drawn, String(tokens["blend"]))
	elif tokens["blend"] == "distortion":
		return null
	var diffuse := ""
	var mask := ""
	for t: Dictionary in data["textures"]:
		if String(t["texture"]).is_empty():
			continue
		if int(t["slot"]) == SLOT_DIFFUSE and diffuse.is_empty():
			diffuse = t["texture"]
		elif int(t["slot"]) == SLOT_ALPHA and mask.is_empty():
			mask = t["texture"]
	if bool(tokens.get("layered", false)) and mask.is_empty():  # its second layer, whatever its slot
		for t: Dictionary in data["textures"]:
			if not String(t["texture"]).is_empty() and t["texture"] != diffuse and not diffuse.is_empty():
				mask = t["texture"]
				break
	if diffuse.is_empty():
		diffuse = mask
		mask = ""
	if diffuse.is_empty():
		return null
	var albedo: Array = texture_of.call(diffuse)
	if albedo.is_empty() or albedo[0] == null:
		return null
	var system: Node3D = new()
	system.setup(data, tokens, albedo, texture_of.call(mask) if not mask.is_empty() else [])
	if goes_into != 0:
		system.drawn_into(goes_into, albedo[0])
	else:
		by_program((system.get_child(0) as MultiMeshInstance3D).material_override, data, texture_of, albedo[0])
	system.name = name.get_file().get_basename().validate_node_name()
	return system


## The texture slots of a file whose shader map's formula is known, by its pass's stages: stage -> slot. {}
## for the rest.
static func program_slots(data: Dictionary) -> Dictionary:
	var how: Array = Programs.of(String(data.get("shader_map", "")))
	var stages: Array = Array((data.get("shader_pass", {}) as Dictionary).get("stages", []))
	var out := {}
	if how.is_empty():
		return out
	for i: int in Programs.stages_of(how[0]):
		if 3 * i + 2 >= stages.size() or int(stages[3 * i]) == 0:
			return {}
		out[i] = int(stages[3 * i])
	return out


## The card drawn by its shader map's own formula (particle_programs.gd, the shader's `program`); as before (by
## the map's name) when it is not known or its diffuse is missing.
## Whether it is.
static func by_program(m: ShaderMaterial, info: Dictionary, texture_of: Callable, albedo: Texture2D) -> bool:
	var slots := program_slots(info)
	if slots.is_empty():
		return false
	var how: Array = Programs.of(String(info["shader_map"]))
	var recipe: Dictionary = how[0]
	var blocks := {}  # slot -> the file's texture entry
	for t: Dictionary in info["textures"]:
		if not String(t["texture"]).is_empty() and not blocks.has(int(t["slot"])):
			blocks[int(t["slot"])] = t
	if not blocks.has(SLOT_DIFFUSE) or not slots.values().has(SLOT_DIFFUSE):
		return false
	var place := {}  # stage -> 0 .. 3: tex_a, tex_b, tex_c, tex_d
	var free: Array = [2, 3]
	if not slots.values().has(SLOT_ALPHA):
		free.append(1)
	for i: int in slots:
		if slots[i] == SLOT_DIFFUSE and not place.values().has(0):
			place[i] = 0
		elif slots[i] == SLOT_ALPHA and not place.values().has(1):
			place[i] = 1
		elif free.is_empty():
			return false
		else:
			place[i] = free.pop_front()
	var flow: Array = recipe.get("flow", [])
	var added: Array = [recipe["c"][1]] if int(recipe.get("kind", 0)) == 1 else [recipe["add"]] if recipe.has("add") else []
	var read := {}  # stage -> its texture; one missing: a flow shifts nothing, an added layer adds nothing
	for i: int in slots:
		var entry: Dictionary = blocks.get(slots[i], {})
		var got: Array = texture_of.call(String(entry["texture"])) if not entry.is_empty() else []
		read[i] = albedo if place[i] == 0 else got[0] if not got.is_empty() else null
		if read[i] == null:
			if flow.has(i):
				flow = []
			elif added.has(i):
				added = []
			else:
				return false  # (by the map's name)
	var stages: Array = Array(info["shader_pass"]["stages"])
	var held_u := Vector4.ZERO
	var held_v := Vector4.ZERO
	for i: int in slots:
		var at: int = place[i]
		var block: Dictionary = blocks.get(slots[i], {})
		if read[i] == null:
			continue
		m.set_shader_parameter(["tex_a", "tex_b", "tex_c", "tex_d"][at], read[i])
		held_u[at] = 1.0 if int(stages[3 * i + 1]) == 1 else 0.0
		held_v[at] = 1.0 if int(stages[3 * i + 2]) == 1 else 0.0
		var from: Dictionary = blocks[SLOT_DIFFUSE] if i in (how[2] as Array) else {} if i in (how[3] as Array) else block
		_move(m, ["", "mask_", "c_", "d_"][at], from, int(recipe.get("kind", 0)) == 1 and at == 1)
	m.set_shader_parameter("clamp_u", held_u)
	m.set_shader_parameter("clamp_v", held_v)
	m.set_shader_parameter("prog_kind", int(recipe.get("kind", 0)))
	var pick := func(list: Array) -> Vector4:
		var v := Vector4.ZERO
		for i: int in list:
			v[place[i]] = 1.0
		return v
	m.set_shader_parameter("colour_of", pick.call(recipe["c"]))
	m.set_shader_parameter("colour_gain", float(recipe.get("g", 1.0)))
	m.set_shader_parameter("tinted", bool(recipe.get("tint", 0)))
	var gains := Vector4.ZERO
	for a: Array in recipe["a"]:
		gains[place[a[0]]] = float(a[1])
	m.set_shader_parameter("alpha_gain", gains)
	m.set_shader_parameter("alpha_last", bool(recipe.get("last", false)))
	m.set_shader_parameter("dissolve", int(recipe.get("dis", 0)))
	m.set_shader_parameter("flow_of", pick.call(flow))
	m.set_shader_parameter("moved_of", pick.call(recipe.get("moved", []) if not flow.is_empty() else []))
	m.set_shader_parameter("added_of", pick.call(added))
	m.set_shader_parameter("alpha_ref", float(how[1]) / 255.0 if int(how[1]) > 0 else -1.0)
	m.set_shader_parameter("alpha_above", bool(recipe.get("above", false)))
	m.set_shader_parameter("alpha_multiplier", 1.0)  # (in the recipe's gains)
	m.set_shader_parameter("soft_range", SOFT_RANGE if bool(recipe.get("fade", false)) else 0.0)
	m.set_shader_parameter("program", true)
	return true


## A texture's own movement, its animation block's (PA7), under the shader's names with this prefix.
static func _move(m: ShaderMaterial, prefix: String, t: Dictionary, centred := false) -> void:
	var block := bool(t.get("has_block", false))
	var moving := block and int(t.get("mode", 0)) == 2
	var scale: Vector2 = t["uv_scale"] if block else Vector2.ONE
	var random_start: Vector2 = t["uv_random_start"] if block else Vector2.ZERO
	# (ours: an added layer turning about its middle stays centred; from a random start its pattern was cut
	# straight at the card's edges)
	if centred and bool(t.get("rotate_about_centre", false)):
		random_start = Vector2.ZERO
		scale = scale.max(Vector2.ONE)  # (ours too: drawn larger than its card it was cut the same way)
	m.set_shader_parameter(prefix + "uv_scale", Vector2(scale.x if scale.x != 0.0 else 1.0, scale.y if scale.y != 0.0 else 1.0))
	m.set_shader_parameter(prefix + "scroll", t["uv_speed"] if moving else Vector2.ZERO)
	m.set_shader_parameter(prefix + "scroll_random", t["uv_speed_random"] if moving else Vector2.ZERO)
	m.set_shader_parameter(prefix + "scroll_start", t["uv_start"] if block else Vector2.ZERO)
	m.set_shader_parameter(prefix + "scroll_random_start", Vector2(1.0 if random_start.x != 0.0 else 0.0, 1.0 if random_start.y != 0.0 else 0.0))
	m.set_shader_parameter(prefix + "scroll_clamp", block and bool(t["uv_clamp"]))
	m.set_shader_parameter(prefix + "uv_turn", Vector2(float(t["rotation_start"]) if block else 0.0, float(t["rotation_speed"]) if moving else 0.0))
	m.set_shader_parameter(prefix + "uv_turn_random", float(t["rotation_speed_random"]) if moving else 0.0)
	m.set_shader_parameter(prefix + "uv_pivot", 0.5 if block and bool(t.get("rotate_about_centre", false)) else 0.0)


var map_material: ShaderMaterial = null  # of a system drawn into a map (ripple_maps.gd), null for the rest


func drawn_into(kind: int, albedo: Texture2D) -> void:
	var draw := get_child(0) as MultiMeshInstance3D
	draw.layers = 0  # (no camera of the world sees it)
	map_material = ShaderMaterial.new()
	map_material.shader = MAP_SHADER
	map_material.set_shader_parameter("albedo_tex", albedo)
	map_material.set_shader_parameter("by_alpha", kind == 2)
	for key: String in ["frames", "frame_count", "aspect"]:
		var value: Variant = (draw.material_override as ShaderMaterial).get_shader_parameter(key)
		if value != null:
			map_material.set_shader_parameter(key, value)
	add_to_group(&"into_water" if kind == 1 else &"into_mist")


static func _drawn_so(blend: String) -> Shader:
	if not shaders.has(blend):
		var shader := Shader.new()
		shader.code = SHADER.code.replace("blend_mix;", blend + ";")
		shaders[blend] = shader
	return shaders[blend]


## Every way the cards are drawn (made ready while a world loads: main.gd _warm_flash).
static func all_shaders() -> Array[Shader]:
	var out: Array[Shader] = []
	for blend: Variant in BLENDS.values():
		out.append(_drawn_so(String(blend)))
	return out


func setup(data: Dictionary, tokens: Dictionary, albedo: Array, mask: Array) -> void:
	info = data
	still = int(data.get("kind", 0)) in STILL_KINDS
	var blend: String = BLENDS.get(tokens["blend"], "blend_mix")
	var material := ShaderMaterial.new()
	material.shader = _drawn_so(blend)
	material.set_shader_parameter("albedo_tex", albedo[0])
	var rects: Array = albedo[1] if albedo.size() > 1 else []
	# a torch's flame: one still colour texture under a flipbook of alpha frames (flameAlpha, 24): the
	# frames are the mask's then, the colour tiled and scrolled over the card
	var mask_rects: Array = mask[1] if mask.size() > 1 and mask[0] != null else []
	var on_mask := rects.size() <= 1 and mask_rects.size() > 1
	if on_mask:
		rects = mask_rects
	material.set_shader_parameter("frames_on_mask", on_mask)
	frame_count = clampi(rects.size(), 1, MAX_FRAMES)
	var packed: Array[Vector4] = []
	for i in MAX_FRAMES:
		var r: Rect2 = rects[i] if i < rects.size() else Rect2(0, 0, 1, 1)
		packed.append(Vector4(r.position.x, r.position.y, r.size.x, r.size.y))
	material.set_shader_parameter("frames", packed)
	# the alpha texture's frames are its own (a still mask under a flipbook covers the whole card; one
	# of other frames keeps in step): only when the flipbook is the colour's
	var own: Array[Vector4] = []
	var mask_count := 1 if on_mask else clampi(mask_rects.size(), 1, MAX_FRAMES)
	for i in MAX_FRAMES:
		var r: Rect2 = mask_rects[i] if not on_mask and i < mask_rects.size() else Rect2(0, 0, 1, 1)
		own.append(Vector4(r.position.x, r.position.y, r.size.x, r.size.y))
	material.set_shader_parameter("mask_frames", own)
	material.set_shader_parameter("mask_frame_count", mask_count)
	material.set_shader_parameter("frame_count", frame_count)
	material.set_shader_parameter("fade_with_distance", int(data["kind"]) in [7, 8])
	if int(data["kind"]) in [6, 8]:  # foliage: swayed by its flFoliage fields (the formula ours, PA10.6)
		var fol: Dictionary = data.get("foliage", {})
		var reach_of := float(fol.get("max_offset", 1.0))
		material.set_shader_parameter("sway_freq", float(fol.get("frequency", 1.0)))
		material.set_shader_parameter("sway_amount", 0.08 * reach_of * float(fol.get("osc_wind", 0.0)))
		material.set_shader_parameter("sway_lean", 0.03 * reach_of * float(fol.get("prevailing_wind", 0.0)))
		material.set_shader_parameter("push_strength", 0.4 * reach_of)
		foliage = true
	# a card is its size wide and size x stretch x its frame's height / width tall (d3sno 70_particles.md
	# PA10.9); the frames of one sheet share their proportions, so the first frame's are used
	var size := ((mask[0] if on_mask else albedo[0]) as Texture2D).get_size()
	var first: Rect2 = rects[0] if not rects.is_empty() else Rect2(0, 0, 1, 1)
	if size.x > 0 and first.size.x > 0:
		tall = clampf(first.size.y * size.y / (first.size.x * size.x), 0.125, 8.0)
		material.set_shader_parameter("aspect", tall)
	if not mask.is_empty() and mask[0] != null:
		material.set_shader_parameter("mask_tex", mask[0])
		material.set_shader_parameter("use_mask", true)
		material.set_shader_parameter("mask_from_alpha", mask_alpha(mask[0] as Texture2D))
		material.set_shader_parameter("mask_tints", tinted_mask(mask[0] as Texture2D))
	var facing := int(data["facing"])
	material.set_shader_parameter("facing", 1 if facing in FLAT_FACINGS or ORIGIN_FACINGS.has(facing) else 2 if facing in UPRIGHT_FACINGS
			else 3 if facing == LOCKED_FACING else 0)
	# soft particles: our range, in the game's units (d3sno gives only the name's token)
	material.set_shader_parameter("soft_range", SOFT_RANGE if tokens["soft"] else 0.0)
	material.set_shader_parameter("premultiply", tokens["blend"] == "premultiplied")
	material.set_shader_parameter("two_alphas", (data["curves"] as Dictionary).has("ext_particle_alpha_aux"))
	material.set_shader_parameter("layered", bool(tokens.get("layered", false)))
	if int((data.get("shader_pass", {}) as Dictionary).get("depth_test", 0)) == FxLayers.DEPTH_ALWAYS:
		material.set_shader_parameter("lift", FxLayers.LIFT)
	elif facing in FLAT_FACINGS or ORIGIN_FACINGS.has(facing):
		material.set_shader_parameter("lift", FLAT_LIFT)  # (a flat ring: half of it lay in sloping ground)
	material.set_shader_parameter("bottom_aligned", int(data["flags"]) & FLAG_BOTTOM_ALIGNED != 0)
	material.set_shader_parameter("alpha_multiplier", float(tokens["alpha_multiplier"]))
	material.set_shader_parameter("colour_multiplier", float(tokens["colour_multiplier"]))
	var albedo_name: String = albedo[2] if albedo.size() > 2 else ""
	var mask_name: String = mask[2] if mask.size() > 2 else ""
	var flip := {}  # the flipbook's animation block (mode 3), for the simulation
	for t: Dictionary in data["textures"]:
		if not bool(t["has_block"]) or String(t["texture"]).is_empty():
			continue
		var scale: Vector2 = t["uv_scale"]
		scale = Vector2(scale.x if scale.x != 0.0 else 1.0, scale.y if scale.y != 0.0 else 1.0)
		# mode 2 moves the UV (d3sno PA7): a start offset (or a random one), a speed of base + r x random
		# extra (r drawn once: here once for the system), wrapped or clamped; a start turn and a turn speed
		var moving := int(t["mode"]) == 2
		# each particle draws its own start (where the block says random), speeds and turn speed (the
		# shader, from its draw and age: the clean-room description's point 8)
		var start: Vector2 = t["uv_start"]
		var random_start: Vector2 = t["uv_random_start"]
		var random_at := Vector2(1.0 if random_start.x != 0.0 else 0.0, 1.0 if random_start.y != 0.0 else 0.0)
		var speed := Vector2.ZERO
		var extra := Vector2.ZERO
		var turn := Vector2(float(t["rotation_start"]), 0.0)
		var turn_extra := 0.0
		if moving:
			speed = t["uv_speed"]
			extra = t["uv_speed_random"]
			turn.y = float(t["rotation_speed"])
			turn_extra = float(t["rotation_speed_random"])
		var flipbook: bool = t["texture"] == (mask_name if on_mask else albedo_name)
		if flipbook and int(t["mode"]) == 3:
			flip = {"start": int(t["start_frame"]), "start_random": int(t["start_frame_random"]),
					"rate": float(t["frame_rate"]), "rate_random": float(t["frame_rate_random"]),
					"loop": bool(t["frame_loop"])}
		var prefix := ""
		if t["texture"] == albedo_name:
			prefix = ""
		elif t["texture"] == mask_name and not on_mask:
			prefix = "mask_"
		else:
			continue
		material.set_shader_parameter(prefix + "uv_scale", scale)
		material.set_shader_parameter(prefix + "scroll", speed)
		material.set_shader_parameter(prefix + "scroll_start", start)
		material.set_shader_parameter(prefix + "scroll_clamp", bool(t["uv_clamp"]))
		material.set_shader_parameter(prefix + "uv_turn", turn)
		material.set_shader_parameter(prefix + "scroll_random", extra)
		material.set_shader_parameter(prefix + "uv_turn_random", turn_extra)
		# (ours: a layered card's second texture turning about its middle stays centred; from a random start its
		# pattern was cut straight at the card's edges)
		if bool(tokens.get("layered", false)) and bool(t.get("rotate_about_centre", false)):
			random_at = Vector2.ZERO
		material.set_shader_parameter(prefix + "scroll_random_start", random_at)
		# word 35 bit 3: turned and tiled about the texture's middle, else its corner (PA7)
		material.set_shader_parameter(prefix + "uv_pivot", 0.5 if bool(t.get("rotate_about_centre", false)) else 0.0)
	# a weather's sheets (weather.gd's hold_frames) when the block gives no random start: one frame each,
	# drawn at random and kept (ours)
	if bool(data.get("hold_frames", false)) and float(flip.get("rate", 0.0)) == 0.0 and int(flip.get("start_random", 0)) == 0:
		flip["start_random"] = frame_count - 1
	flip["frames"] = frame_count
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.use_custom_data = true
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	multimesh.mesh = quad
	multimesh.instance_count = MAX_PARTICLES if still else 0  # (a running one's grows as it needs: D3Particles.run)
	multimesh.visible_instance_count = 0
	var draw := MultiMeshInstance3D.new()
	draw.multimesh = multimesh
	draw.material_override = material
	draw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	draw.custom_aabb = AABB(Vector3.ONE * -60.0, Vector3.ONE * 120.0)  # cards move in the shader
	add_child(draw)
	sim = ClassDB.instantiate("D3Particles")
	ClassDB.class_call_static(&"D3Particles", &"set_world", GAME_AXES)
	sim.call("setup", data, flip, MAX_PARTICLES)
	wants_inputs = bool(sim.call("wants_inputs"))
	if sim.has_method("spins") and bool(sim.call("spins")):  # drawn with each card's own axes
		material.set_shader_parameter("facing", 1)
	events = EventsLib.of(data)
	if events != null and (events.has(EventsLib.BORN) or events.has(EventsLib.DIED)):
		sim.call("track", true)
	sim.call("set_arrow", 2 if facing == FRISBEE_FACING else int(ORIGIN_FACINGS[facing]) if ORIGIN_FACINGS.has(facing)
			else 5 if facing == UP_FACING else 6 if facing == SPIKY_FACING else 1 if facing in ARROW_FACINGS else 0)


## The emitter types d3sno finds naming a part of the owner's mesh (70_particles.md PA5).
const MESH_EMITTERS := [6, 7, 11]


## Emits from the owner's mesh when the file says so: `owner` the actor's piece, this system its child.
## (Which part the sub-object hash names is not known: all its meshes, hidden ones included.)
## The cards drawn `k` times as tall (the shader's length_scale), their width as it is, `bright` times
## as opaque and not softened where they near what is behind (rays lying over the ground would fade
## out along their length), fanned: each card turned up to `fan` radians about the vertical and `widen`
## times wider at its ends.
func set_length(k: float, bright := 1.0, fan := 0.0, widen := 0.0) -> void:
	var draw := get_child(0) as MultiMeshInstance3D if get_child_count() > 0 else null
	if draw != null and draw.material_override is ShaderMaterial:
		var m := draw.material_override as ShaderMaterial
		m.set_shader_parameter("length_scale", k)
		m.set_shader_parameter("fan_angle", fan)
		fan_unplaced = fan != 0.0  # its centre set once it stands in the world (_process)
		m.set_shader_parameter("fan_widen", widen)
		if bright != 1.0:
			var a: Variant = m.get_shader_parameter("alpha_multiplier")
			m.set_shader_parameter("alpha_multiplier", (float(a) if a != null else 1.0) * bright)
			m.set_shader_parameter("soft_range", 0.0)
		long_rays = [m, float(m.get_shader_parameter("alpha_multiplier")) / bright, bright, k]
		near_at = -1.0
		draw.custom_aabb = AABB(Vector3.ONE * -60.0 * k, Vector3.ONE * 120.0 * k)


func emit_from(owner: Node3D) -> void:
	if int(info["emitter_type"]) in MESH_EMITTERS:
		var points := PackedVector3Array()
		var to_local := _relative(self, owner).affine_inverse()
		for mi: MeshInstance3D in owner.find_children("*", "MeshInstance3D", true, false):
			if mi.mesh == null:
				continue
			var xf := to_local * _relative(mi, owner)
			for f in mi.mesh.get_faces():
				points.append(xf * f)
				if points.size() >= 6000:
					break
		sim.call("set_emitter_triangles", points)


## `node`'s transform in `ancestor`'s space (outside the tree too).
static func _relative(node: Node3D, ancestor: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != ancestor:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf


## Told to stop (the effect that holds it has ended): the system plays its outro, its system curves
## going into their tails (d3sno 70_particles.md PA10.1; eType 4 to 8 at once, PA10.6), and is freed once
## its last particles are gone.
var stopping := false
var foliage := false  # pushed by the hero: push_from kept at the camera's target (the hero)
# How near the hero must be for it to be told where he is: past it none of its cards is pushed (a bog's 450 patches
# told each frame took 2 ms). How far its cards reach counts, and PUSH_AHEAD for the frames until it is looked at again.
const PUSH_RADIUS := 4.0   # particle.gdshader's push_radius
const PUSH_AHEAD := 10.0
var push_reach := INF


## What it was on is gone (a missile struck, an actor removed): the game lets its particle systems go
## (the clean-room description's point 2), each left where it stands in the world, following nothing, playing
## its outro; its particles live on. `node` is then freed; anything else under it goes with it.
static func let_go(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var keep: Node = node.get_parent()
	if keep != null:
		for sys: Node in node.find_children("*", "Node3D", true, false):
			if sys.has_method("stop_and_free") and not bool(sys.get("still")) and sys.is_inside_tree():
				var at := (sys as Node3D).global_transform
				sys.get_parent().remove_child(sys)
				keep.add_child(sys)
				(sys as Node3D).global_transform = at
				sys.set("follow", Callable())
				sys.set("wants_inputs", false)  # (as strong as it was: it is on nobody now)
				sys.call("stop_and_free")
	node.queue_free()


func stop_and_free() -> void:
	if stopping:
		return
	stopping = true
	if events != null and bool(info.get("infinite", false)):  # (a finite one is told nothing: it plays on to its end)
		events.tell(self, EventsLib.STOPPED)
	sim.call("stop")


## Runs the file's prepump time (once the emitter is known). A system of the static kinds is filled at
## once instead: stepped through its system duration (at least a second, at most STILL_FILL), then kept.
func start() -> void:
	if wants_inputs:
		_look_inputs(0.0)
	sim.call("prepump")
	if still:
		var fill := clampf(float(info.get("duration", 1.0)), 1.0, STILL_FILL)
		for i in int(fill * 30.0):
			sim.call("step", 1.0 / 30.0)
		multimesh.buffer = sim.call("buffer")
		multimesh.visible_instance_count = sim.call("count")


## The kinds 4 to 8 (d3sno 70_particles.md PA10.6: light shafts and mist, grass and cattail patches,
## ground clutter) are not stepped as the other systems: their particles are not aged, moved or spawned
## again once made; 6 and 8 only sway (the foliage shader). Stepped as cards they died and were born
## elsewhere, so a bog's grass came and went in patches. How the game first fills them is not known:
## here by stepping them through their system duration at once (ours).
const STILL_KINDS := [4, 5, 6, 7, 8]
const STILL_FILL := 10.0  # seconds
var still := false


var fan_unplaced := false
## A flat way in the owner's parent's space (the world's) the rays lean (the shader's lean_dir), set in
## world space once it stands in the world; ZERO: not leant.
var lean_local := Vector3.ZERO
var lean_unplaced := false


func lean_toward(way: Vector3) -> void:
	lean_local = way
	lean_unplaced = way != Vector3.ZERO
## Lengthened, brightened rays (set_length) seen from near (the hero at the passage, as at a level's
## start) wash the view over: within NEAR_DIM of the camera's target they go back to their own length
## and brightness, at full only from FAR_DIM on (ours).
const NEAR_DIM := 40.0
const FAR_DIM := 140.0
var long_rays: Array = []  # [material, own alpha, brightness, length], [] when not lengthened
var near_at := -1.0        # the last share of the lengthening applied


## Where the system is each frame while it follows something (a hardpoint of an actor's posed bone),
## or an empty Callable; it stays where it was once what it follows returns null (the actor gone).
var follow := Callable()
var leaves := false        # it ends (its outro) when what it follows is gone
const EventsLib := preload("res://viewer/particle_events.gd")
var events: RefCounted = null  # what its file sets off (particle_events.gd)


## Its events of this frame: the system's own once it runs, its particles' as they come and go.
func _tell_events() -> void:
	events.tell(self, EventsLib.MADE)
	var told: PackedFloat32Array = sim.call("take_events")
	for i in mini(told.size() / 9, EventsLib.MOST_A_FRAME):
		var at := i * 9
		var way := Vector3(told[at + 5], told[at + 6], told[at + 7])
		var turn := Basis(Quaternion(Vector3.RIGHT, way.normalized())) if way.length() > 0.001 else Basis.IDENTITY
		var number := int(told[at + 1])
		var who := [self]
		var along := func() -> Variant:
			if not is_instance_valid(who[0]) or not (who[0] as Node3D).is_inside_tree():
				return null
			var now: Variant = who[0].sim.call("place_of", number)
			return ((who[0] as Node3D).global_transform * (now as Transform3D)).orthonormalized() if now != null else null
		events.tell_of(self, EventsLib.BORN if told[at] == 0.0 else EventsLib.DIED,
				(global_transform * Transform3D(turn, Vector3(told[at + 2], told[at + 3], told[at + 4]))).orthonormalized(),
				along, told[at + 8])


# How many of a file run now, near and seen (its dwMaxSystems counts them over the whole client; ours: not those of
# the far parts of a world, which the game has not made).
static var running := {}  # file -> its systems

static func full(file: String, most: int) -> bool:
	var left := []
	var now := 0
	for id: int in running.get(file, []):
		var node := instance_from_id(id) as Node3D if is_instance_id_valid(id) else null
		if node == null:
			continue
		left.append(id)
		if node.is_inside_tree() and not node.is_queued_for_deletion() and node.is_visible_in_tree() \
				and node.global_position.distance_to(centre) <= reach:
			now += 1
	running[file] = left
	return now >= most


## How far the `shown` first cards of a multimesh's buffer of `count` (a 3 x 4 matrix first in each) lie from its origin, with their own size.
static func cards_reach(buffer: PackedFloat32Array, count: int, shown: int) -> float:
	var most := 0.0
	var each := buffer.size() / maxi(count, 1)
	for i in shown if each >= 12 else 0:
		var at := i * each
		most = maxf(most, Vector3(buffer[at + 3], buffer[at + 7], buffer[at + 11]).length()
				+ Vector3(buffer[at], buffer[at + 4], buffer[at + 8]).length())
	return most


static func count_in(file: String, node: Node3D) -> void:
	(running.get_or_add(file, []) as Array).append(node.get_instance_id())
var wants_inputs := false  # a curve of its goes by its actor, the hero or the weather


## A system that waits (too far, unseen, or the world held) looks again only IDLE_FRAMES later: a town
## holds ~1000 systems near the hero and only tens of them run (ours).
## A waiting one is not processed at all: it goes on `sleepers`, looked over in turn by wake_waiting (the
## empty calls of ~900 took over a millisecond a frame).
const IDLE_FRAMES := 8
static var sleepers: Array = []  # the systems waiting (some freed since)
static var sleeper_next := 0


## Called once a frame: an IDLE_FRAMES-th of the waiting systems looked at, those with something to do
## processed again.
static func wake_waiting(delta := 0.0) -> void:
	clock += delta
	var count := sleepers.size()
	for i in ceili(float(count) / IDLE_FRAMES):
		if sleepers.is_empty():
			return
		if sleeper_next >= sleepers.size():
			sleeper_next = 0
		var one: Variant = sleepers[sleeper_next]
		if is_instance_valid(one) and not one.wanted():
			sleeper_next += 1
			continue
		if is_instance_valid(one):
			one.set_process(true)
		sleepers[sleeper_next] = sleepers[sleepers.size() - 1]  # (their order does not matter)
		sleepers.pop_back()


## The camera whose view tells which running systems are seen (each frame; null: all are): the others run ten
## times a second (D3Particles.skip), a town's 170 mostly out of view cost 2 ms a frame.
static func look_from(camera: Camera3D) -> void:
	seen_from = camera.get_viewport() if camera != null and camera.is_inside_tree() else null
	view = camera.get_frustum() if seen_from != null else []
	if ClassDB.class_exists(&"D3Particles"):
		ClassDB.class_call_static(&"D3Particles", &"look", view)


## Whether what reaches `far` round `at` is wholly out of that view.
static func out_of_view(at: Vector3, far: float) -> bool:
	for p: Plane in view:
		if p.distance_to(at) > far:
			return true
	return false


## The box it is drawn within, from how far its cards reach (sim.extent): a system out of view is not drawn.
## Changed only when they reach past it or it is far too large.
func _box() -> void:
	if not long_rays.is_empty():
		return  # its cards are far longer (set_length's own box)
	var need := float(sim.call("extent"))
	if need > boxed or need * 6.0 + 12.0 < boxed:
		boxed = need * 1.5 + 2.0
		(get_child(0) as MultiMeshInstance3D).custom_aabb = AABB(Vector3.ONE * -boxed, Vector3.ONE * 2.0 * boxed)


func _sleep() -> void:
	set_process(false)
	sleepers.append(self)


## Whether a waiting system has something to do again: stopped, following, unplaced or, near and seen,
## to run (one of the static kinds: only to sway away from the hero, once he is at it).
func wanted() -> bool:
	if not is_inside_tree():
		return false  # what it stands on is taken out for now (visible all the same, by is_visible_in_tree)
	if stopping or follow.is_valid() or fan_unplaced or lean_unplaced:
		return true
	if still:
		return foliage and is_visible_in_tree() and global_position.distance_to(centre) <= push_reach
	return live and is_visible_in_tree() and global_position.distance_to(centre) <= reach


## A system's size is its own, not its owner's (d3sno 70_particles.md PA10: start scale x particle scale x system
## scale; an actor's size comes in only by a curve's function): the scale of what it stands on is taken off it
## (the trap's rune was 3.75 times too large, its proxy's size). One put down at a given size (main.effect_at's
## `scale`, meta "sized") keeps that. One worn by a particle that is an actor (actor_particles.gd) grows and
## shrinks with that particle: only what its system stands on is taken off.
static func own_size(node: Node3D) -> void:
	var over := node.get_parent_node_3d()
	if over == null or not node.is_inside_tree():
		return
	var asked := 1.0
	var base := over
	var n: Node = over
	while n != null:
		if n.has_meta("of_actors") and base == over:
			base = n as Node3D
		if n.has_meta("sized"):
			asked = float(n.get_meta("sized"))
			break
		n = n.get_parent()
	var s := base.global_basis.get_scale().x
	if s > 0.0001 and absf(s - asked) > 0.001:
		node.basis = node.basis.scaled(Vector3.ONE * (asked / s))


var sized := false


## What the event that put a system out says of its strength (its particle scalar, the message scalar its file's curves
## go by: a blood spray small in one effect, large in another); other nodes take none.
static func strength(node: Node, value: float) -> void:
	if node != null and value != 1.0 and node.get("sim") != null and (node.get("sim") as Object).has_method("set_message_scalar"):
		node.sim.call("set_message_scalar", value)


## The values its curves go by of the actor it is on, the hero and the weather (set by the viewer: main.gd
## particle_inputs, NAN for what there is not), looked up as often.
static var inputs_of := Callable()
const INPUTS_EVERY := 0.1
var inputs_left := 0.0
var looked := false


func _look_inputs(delta: float) -> void:
	inputs_left -= delta
	if inputs_left <= 0.0 and inputs_of.is_valid() and is_inside_tree():
		inputs_left = INPUTS_EVERY if looked else INPUTS_EVERY * randf()  # (those begun together do not stay in step)
		looked = true
		sim.call("set_inputs", inputs_of.call(self))


func _process(delta: float) -> void:
	if sized and not still and long_rays.is_empty() and seen_from != null and get_viewport() == seen_from \
			and bool(sim.call("skip", delta)):
		return
	if wants_inputs:
		_look_inputs(delta)
	if not sized and is_inside_tree():
		sized = true
		own_size(self)
	if leaves and not follow.is_valid():  # whoever told where it was is gone
		leaves = false
		if bool(info.get("infinite", false)):
			stop_and_free()
	if follow.is_valid():
		var at: Variant = follow.call()
		if at is Transform3D:
			global_transform = at
		else:
			follow = Callable()
			if leaves and bool(info.get("infinite", false)):
				stop_and_free()
	if fan_unplaced and is_inside_tree() and get_child_count() > 0:
		fan_unplaced = false
		((get_child(0) as MultiMeshInstance3D).material_override as ShaderMaterial).set_shader_parameter(
				"fan_centre", global_position)
	if lean_unplaced and is_inside_tree() and get_child_count() > 0 and get_parent() != null \
			and get_parent().get_parent() is Node3D:
		lean_unplaced = false
		var w: Vector3 = (get_parent().get_parent() as Node3D).global_transform.basis * lean_local
		w.y = 0.0
		if w.length() > 0.001:
			((get_child(0) as MultiMeshInstance3D).material_override as ShaderMaterial).set_shader_parameter(
					"lean_dir", w.normalized())
	if not long_rays.is_empty():
		var share := clampf((global_position.distance_to(centre) - NEAR_DIM) / (FAR_DIM - NEAR_DIM), 0.0, 1.0)
		if absf(share - near_at) > 0.02:
			near_at = share
			var m: ShaderMaterial = long_rays[0]
			m.set_shader_parameter("alpha_multiplier", float(long_rays[1]) * lerpf(1.0, float(long_rays[2]), share))
			m.set_shader_parameter("length_scale", lerpf(1.0, float(long_rays[3]), share))
	if foliage and is_visible_in_tree() and get_child_count() > 0:
		((get_child(0) as MultiMeshInstance3D).material_override as ShaderMaterial).set_shader_parameter(
				"push_from", centre)
		if push_reach == INF:
			push_reach = PUSH_RADIUS + PUSH_AHEAD + cards_reach(sim.call("buffer"), multimesh.instance_count, multimesh.visible_instance_count) * global_basis.get_scale().x
	if stopping and still:
		queue_free()  # the static kinds go at once (PA10.6)
		return
	if still:  # made at start(), only swayed
		if long_rays.is_empty() and not fan_unplaced and not lean_unplaced and not follow.is_valid() \
				and not (foliage and is_visible_in_tree() and global_position.distance_to(centre) <= push_reach):
			_sleep()
		return
	if stopping and (bool(sim.call("finished")) or not is_visible_in_tree()
			or global_position.distance_to(centre) > reach):
		if events != null:
			events.tell(self, EventsLib.GONE)
		queue_free()  # its outro played (or unseen: nothing to fade)
		return
	if not live or not is_visible_in_tree() or global_position.distance_to(centre) > reach:
		if long_rays.is_empty() and not fan_unplaced and not lean_unplaced and not follow.is_valid():
			_sleep()
		return  # waits as it is (global space, as the camera's target)
	# (its particles stay in the world as it moves)
	if not bool(sim.call("run", delta, global_transform, multimesh, tall)):
		if events != null:
			_tell_events()
			events.tell(self, EventsLib.GONE)
		queue_free()  # a finite system at its duration's end, or its outro's: gone with its particles
		return
	if events != null:
		_tell_events()
	_box()
