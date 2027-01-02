## The game's effect materials made of texture layers: which layers give the colour and which the opacity,
## and how strongly, per family of shader maps (our clean-room description of what they compute; drawn by
## fx_layers.gdshader). The layers' textures, their wrapping and the blend are the material's and the
## pass's own (D3Game appearance_info "slots", material_pass).
extends RefCounted

const SHADER := preload("res://viewer/fx_layers.gdshader")
const PROGRAM := preload("res://viewer/fx_program.gdshader")
const Programs := preload("res://viewer/actor_programs.gd")
const COLOUR_SLOTS := [1, 11, 13, 15, 17]  # diffuse, diffuse layers 1 .. 4
const MASK_SLOTS := [12, 14, 16, 19, 42]   # alpha layers 1 .. 3, alpha, alpha layer 4
const ALPHA_SLOT := 19
const CULL_BACK := 2                       # a pass's culling: its back sides not drawn
const FACTOR_ONE := 2                      # a blend's target factor: kept whole (the layer is added)
# the fall-off's power where a surface turns from the eye: twice the material's falloff power (its tag
# 196864, default 1: main.gd _fx_layers_part)
const EDGE_POWER := 2.0

const DEPTH_ALWAYS := 8                    # a pass's depth function: drawn whatever is before it
const SOFT := 6.0                          # world units a soft glow goes out over where it meets the scene
const LIFT := 20.0                         # fx_layers.gdshader, particle.gdshader: lift (world units, ours)

static var white: Texture2D = null
static func _white() -> Texture2D:
	if white == null:
		var image := Image.create_empty(1, 1, false, Image.FORMAT_RGBA8)
		image.fill(Color.WHITE)
		white = ImageTexture.create_from_image(image)
	return white


static var programs := {}  # render modes -> PROGRAM drawn so
static var shaders := {}  # render blend -> SHADER drawn so
static var passes := {}   # shader map -> material_pass


## Whether a shader map only bends the picture behind it (its pass draws in the distortion layer, whatever
## its name: actor_snakeman_cloak*): not drawn, as a distortion particle is not.
static func distorts(g: Object, shader: String) -> bool:
	return bool(pass_of(g, shader).get("distortion", false))


static func pass_of(g: Object, shader: String) -> Dictionary:
	if shader.is_empty() or g == null or not g.has_method("material_pass"):
		return {}
	if not passes.has(shader):
		passes[shader] = g.call("material_pass", shader)
	return passes[shader]


## A shader map's recipe by its family's name, by the pass's texture stages: "colour", "alpha" (the stages
## that count), "colour_gain", "alpha_gain", "edge", "kind", "second" (the stages on the second UV set),
## "still" (the stages that never move). {} for a shader map of no family known.
static func recipe(shader: String) -> Dictionary:
	var n := shader.to_lower()
	var wave := {"colour": [1, 2], "alpha": [0, 1, 2], "colour_gain": 2.0, "alpha_gain": 4.0, "edge": 1}
	if n.contains("seismicslam_wave"):
		if n.contains("_cm_"):
			wave["colour_gain"] = 1.0
		if n.contains("appfx_skin"):
			wave["alpha"] = [1, 2]
		if n.contains("noedgealpha") or n.begins_with("rope_"):
			wave["edge"] = 3
		elif n.contains("2sided"):
			wave["edge"] = 2
		return wave
	if n.contains("brilliantswipe"):
		wave["edge"] = 2 if n.contains("2sided") else 1
		return wave
	if n.contains("grimscythe_base_swipe"):
		wave["edge"] = 2
		return wave
	if n.contains("portalguardian_portal"):
		wave["second"] = [1, 2]
		return wave
	if n.contains("levelup_wave"):
		return {"colour": [1, 2, 3], "alpha": [0, 1, 2, 3], "colour_gain": 4.0, "alpha_gain": 4.0, "edge": 1}
	if n.contains("sweepingwind_trail"):
		return {"colour": [0, 1], "alpha": [0, 1, 2], "colour_gain": 2.0, "alpha_gain": 4.0, "edge": 3, "still": [2]}
	if n.contains("transparent_alphamult_sweepingwind"):
		return {"colour": [0], "alpha": [0, 1, 2]}
	if n.contains("bloodscratches"):
		if n.contains("cm2x"):
			return {"colour": [0, 2, 3], "alpha": [0, 1, 2, 3] if n.contains("am4x") else [0, 1, 2],
					"colour_gain": 8.0, "alpha_gain": 2.0 if n.contains("am4x") else 1.0}
		if n.contains("am4x"):
			return {"colour": [0, 3], "alpha": [0, 1, 2, 3], "colour_gain": 2.0, "alpha_gain": 2.0}
		if n.contains("additive"):
			return {"colour": [0, 1, 2], "alpha": [0, 1, 2], "colour_gain": 4.0}
		return {"colour": [0], "alpha": [0, 1, 2]}
	if n.contains("trebuchet_wipe"):
		return {"colour": [0, 1, 2], "alpha": [0, 1, 2], "colour_gain": 4.0, "alpha_gain": 4.0, "kind": 1,
				"second": [0]}
	if n.contains("floorportal_additive"):
		return {"colour": [], "alpha": [], "kind": 2}
	if n.contains("floorportal_transparent"):
		return {"colour": [0, 1, 2, 3], "alpha": [1, 2, 3], "colour_gain": 8.0, "kind": 3}
	return {}


## For a blended pass of no family known: the colour layers' colours and every layer's alpha multiplied (ours).
static func plain_recipe(stages: PackedInt32Array) -> Dictionary:
	var colour: Array = []
	var alpha: Array = []
	for i in mini(stages.size() / 3, 4):
		if stages[3 * i] in COLOUR_SLOTS:
			colour.append(i)
			alpha.append(i)
		elif stages[3 * i] in MASK_SLOTS:
			alpha.append(i)
	return {"colour": colour, "alpha": alpha} if not colour.is_empty() else {}


## Whether what the shader map computes is known: a family's recipe or its own steps (actor_programs.gd).
static func known(shader: String) -> bool:
	return not recipe(shader).is_empty() or not Programs.of(shader).is_empty()


## A parameter of an effect's material and of the passes that follow it (its fade, its age).
static func tell(m: ShaderMaterial, key: String, value: Variant) -> void:
	while m != null:
		m.set_shader_parameter(key, value)
		m = m.next_pass as ShaderMaterial


## A material's FX function on what it is drawn with: `fx` (function, two values, seconds), `shader` its shader map.
static func function(m: ShaderMaterial, shader: String, fx: Vector4) -> void:
	if fx.x <= 0.0 or m == null:
		return
	tell(m, "fx", fx)
	var by := Programs.fx_value(shader)
	m.set_shader_parameter("fx_colour", by & 1 != 0)
	m.set_shader_parameter("fx_opacity", by & 2 != 0)


## A copy of an effect's material to fade and age by itself, its further passes too.
static func own(m: Material) -> Material:
	var out: Material = m.duplicate()
	for key: StringName in m.get_meta_list():
		out.set_meta(key, m.get_meta(key))
	if m.next_pass != null:
		out.next_pass = own(m.next_pass)
	return out


## The material whose steps are `how` (actor_programs.gd) on the texture stages `stages` ([slot, across, down] each,
## 1 held); null when a texture it multiplies by is missing (an alpha apart).
static func _by_steps(how: Dictionary, stages: PackedInt32Array, slots: Dictionary, uv_of: Callable, texture: Callable,
		dst: int, cull: int, lift: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	var missing: Array = []
	var uvs: Array[Vector4] = []
	var hows: Array[Vector4] = []
	var shifted: Array[float] = []
	var flowing: Array[float] = []
	var flow: Array = how.get("flow", [])
	var read: Array = (flow[0] as Array).duplicate() if not flow.is_empty() else []
	for s: Array in (how["c"] as Array) + (how["a"] as Array):
		if int(s[0]) in [1, 2]:
			read.append(int(s[1]))
	for i in 6:
		uvs.append(Vector4(1, 1, 0, 0))
		hows.append(Vector4.ZERO)
		shifted.append(1.0 if not flow.is_empty() and i in (flow[2] as Array) else 0.0)
		flowing.append(1.0 if not flow.is_empty() and i in (flow[0] as Array) else 0.0)
		if not read.has(i):
			continue
		var slot := int(stages[3 * i]) if 3 * i + 2 < stages.size() else 0
		var t: Texture2D = texture.call(String(slots[slot])) if slots.has(slot) else null
		if slot == ALPHA_SLOT and not slots.has(slot):
			t = _white()  # an alpha the material names no texture for: it hides nothing (ours)
		if t == null:
			missing.append(i)
			continue
		m.set_shader_parameter("tex_%d" % i, t)
		hows[i] = Vector4(1, 1 if stages[3 * i + 1] == 1 else 0, 1 if stages[3 * i + 2] == 1 else 0, int((how.get("uv", {}) as Dictionary).get(i, 0)))
		if not i in (how.get("still", []) as Array):
			var by := int((how.get("like", {}) as Dictionary).get(i, i))
			uvs[i] = uv_of.call(int(stages[3 * by]))
	for key: String in ["c", "a"]:
		var steps: Array[Vector4] = []
		for s: Array in how[key]:
			if int(s[0]) in [1, 2] and int(s[1]) in missing:
				if int(s[0]) == 1:
					return null
				continue  # (nothing to add)
			steps.append(Vector4(s[0], s[1], s[2], s[3]))
		m.set_shader_parameter("colour_count" if key == "c" else "opacity_count", steps.size())
		while steps.size() < 8:
			steps.append(Vector4.ZERO)
		m.set_shader_parameter("colour_steps" if key == "c" else "opacity_steps", steps)
	if not flow.is_empty() and not (flow[0] as Array).any(func(i: int) -> bool: return missing.has(i)):
		m.set_shader_parameter("flow_gain", float(flow[1]))
	m.set_shader_parameter("uv_of", uvs)
	m.set_shader_parameter("how_of", hows)
	m.set_shader_parameter("shifted", shifted)
	m.set_shader_parameter("flowing", flowing)
	var pma := int(how.get("pma", 0))
	var modes := "blend_premul_alpha" if pma != 0 else "blend_add" if dst == FACTOR_ONE else "blend_mix"
	m.set_shader_parameter("times_opacity", pma == 1)
	m.set_shader_parameter("added_whole", pma != 0)
	m.set_shader_parameter("front_only", how.has("front"))
	m.set_shader_parameter("fade_twice", how.has("twice"))
	m.set_shader_parameter("soft_range", SOFT if how.has("soft") else 0.0)
	m.set_shader_parameter("stored_fade", modes == "blend_add" and int(how.get("edge", 0)) in [1, 4])
	m.set_shader_parameter("edge", int(how.get("edge", 0)))
	m.set_shader_parameter("edge_power", EDGE_POWER)
	m.set_shader_parameter("alpha_ref", float(how.get("ref", 0)) / 255.0)
	m.set_shader_parameter("lift", lift)
	m.shader = _drawn_so(modes, cull == CULL_BACK, how.has("depth"), how.has("lit"))
	m.set_meta("glow", true)
	m.set_meta("fx_layers", true)
	return m


static func _drawn_so(modes: String, back := false, depth := false, lit := false) -> Shader:
	var key := modes + (" back" if back else "") + (" depth" if depth else "") + (" lit" if lit else "")
	if not programs.has(key):
		var variant := Shader.new()
		variant.code = PROGRAM.code.replace("blend_mix;", modes + ";")
		if back:
			variant.code = variant.code.replace("cull_disabled,", "cull_back,")
		if depth:
			variant.code = variant.code.replace("depth_draw_never,", "depth_draw_always,")
		if lit:
			variant.code = variant.code.replace("unshaded, ", "").replace("fog_disabled, ", "").replace("shadows_disabled, ", "") \
					.replace("void fragment() {", "void fragment() {\n\tROUGHNESS = 1.0;\n\tSPECULAR = 0.0;")
		programs[key] = variant
	return programs[key]


static func _layered(blend: String) -> Shader:
	if blend == "blend_mix":
		return SHADER
	if not shaders.has(blend):
		var variant := Shader.new()
		variant.code = SHADER.code.replace("blend_mix;", blend + ";")
		shaders[blend] = variant
	return shaders[blend]


## Every way these are drawn, to be made ready while a world loads (a first use in play held a frame up).
static func all_shaders() -> Array[Shader]:
	var out: Array[Shader] = []
	for blend: String in ["blend_mix", "blend_add", "blend_premul_alpha"]:
		out.append(_layered(blend))
		out.append(_drawn_so(blend))
		out.append(_drawn_so(blend, true))
		out.append(_drawn_so(blend, false, true))
		out.append(_drawn_so(blend, true, true))
	out.append(_drawn_so("blend_mix", false, false, true))
	out.append(_drawn_so("blend_mix", true, false, true))
	return out


## The material of a shader map whose steps are known, its further passes that draw colour after it.
static func _program(how: Dictionary, pas: Dictionary, slots: Dictionary, uv_of: Callable, texture: Callable) -> ShaderMaterial:
	var lift := LIFT if int(pas.get("depth_test", 0)) == DEPTH_ALWAYS else 0.0
	var cull := int(pas.get("cull", 0))
	var first := _by_steps(how, pas["stages"], slots, uv_of, texture, int(pas.get("dst", 0)), cull, lift)
	var last := first
	for more: Dictionary in how.get("then", []):
		if last == null:
			break
		var stages := PackedInt32Array()
		for slot: int in more["slots"]:
			stages.append_array([slot, 2, 2])  # (its wrapping is not read: wrapped, ours)
		var next := _by_steps(more, stages, slots, uv_of, texture, int(more["dst"]), cull, lift)
		if next != null:
			next.render_priority = mini(last.render_priority + 1, Material.RENDER_PRIORITY_MAX)  # after it, not in either order
			last.next_pass = next
			last = next
	return first


## The material of a part of shader map `shader`: `slots` its textures, `uv_of` (slot) -> its tiling and
## scroll, `texture` (file) -> Texture2D. Null when it is of no family known (and not `any`, or not
## blended), or a layer it needs has no texture.
static func material(g: Object, shader: String, slots: Dictionary, uv_of: Callable, texture: Callable,
		any := false) -> ShaderMaterial:
	var how := recipe(shader)
	var steps := Programs.of(shader) if how.is_empty() else {}
	if how.is_empty() and steps.is_empty() and not any:
		return null
	var pas := pass_of(g, shader)
	var stages: PackedInt32Array = pas.get("stages", PackedInt32Array())
	if stages.is_empty():
		return null
	if not steps.is_empty():
		var made := _program(steps, pas, slots, uv_of, texture)
		if made != null or not any:
			return made
	if how.is_empty():
		how = plain_recipe(stages) if bool(pas.get("blend_on", false)) else {}
		if how.is_empty():
			return null
	var kind := int(how.get("kind", 0))
	var blend := "blend_mix"
	if kind == 1 or kind == 2 or kind == 0 and int(pas.get("dst", 0)) == FACTOR_ONE:
		blend = "blend_add"
	elif kind == 3:
		blend = "blend_premul_alpha"
	var m := ShaderMaterial.new()
	var held_u := Vector4.ZERO
	var held_v := Vector4.ZERO
	var used: Array = (how["colour"] as Array) + (how["alpha"] as Array) + ([0, 1, 2, 3] if kind == 2 else [])
	for i in mini(stages.size() / 3, 4):
		if not used.has(i):
			continue
		var slot := stages[3 * i]
		var t: Texture2D = texture.call(String(slots[slot])) if slots.has(slot) else null
		if t == null:
			return null
		m.set_shader_parameter("layer_%d" % i, t)
		held_u[i] = 1.0 if stages[3 * i + 1] == 1 else 0.0
		held_v[i] = 1.0 if stages[3 * i + 2] == 1 else 0.0
		m.set_shader_parameter("uv_%d" % i, Vector4(1, 1, 0, 0) if i in how.get("still", []) else uv_of.call(slot))
	m.shader = _layered(blend)
	m.set_meta("glow", true)  # faded and aged as the glows are (main.gd _fade_effect, actor_particles.gd)
	m.set_meta("fx_layers", true)
	m.set_shader_parameter("clamp_u", held_u)
	m.set_shader_parameter("clamp_v", held_v)
	m.set_shader_parameter("second_uv", _picked(how.get("second", [])))
	m.set_shader_parameter("colour_of", _picked(how["colour"]))
	m.set_shader_parameter("alpha_of", _picked(how["alpha"]))
	m.set_shader_parameter("colour_gain", float(how.get("colour_gain", 1.0)))
	m.set_shader_parameter("alpha_gain", float(how.get("alpha_gain", 1.0)))
	m.set_shader_parameter("kind", kind)
	m.set_shader_parameter("edge", int(how.get("edge", 0)))
	m.set_shader_parameter("edge_power", EDGE_POWER)
	m.set_shader_parameter("lift", LIFT if int(pas.get("depth_test", 0)) == DEPTH_ALWAYS else 0.0)
	return m


static func _picked(stages: Array) -> Vector4:
	var v := Vector4.ZERO
	for i: int in stages:
		v[i] = 1.0
	return v
